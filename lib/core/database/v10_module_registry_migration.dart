import 'package:sqflite/sqflite.dart';

class V10ModuleRegistryMigration {
  const V10ModuleRegistryMigration._();

  static const version = 10;

  static Future<void> apply(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS enabled_modules (
        module_id TEXT PRIMARY KEY,
        is_enabled INTEGER NOT NULL DEFAULT 0 CHECK (is_enabled IN (0,1)),
        updated_at TEXT NOT NULL,
        updated_by TEXT REFERENCES users(id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        setting_key TEXT PRIMARY KEY,
        setting_value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS dashboard_actions (
        position INTEGER PRIMARY KEY CHECK (position BETWEEN 1 AND 9),
        action_id TEXT NOT NULL UNIQUE,
        is_enabled INTEGER NOT NULL DEFAULT 1 CHECK (is_enabled IN (0,1)),
        updated_at TEXT NOT NULL
      )
    ''');

    final now = DateTime.now().toUtc().toIso8601String();
    const modules = [
      'pos_cashier',
      'expiry_alerts',
      'bulk_pricing',
      'fx_audit',
      'credit_accounts',
      'local_device_transfer',
    ];
    for (final module in modules) {
      await db.insert(
        'enabled_modules',
        {
          'module_id': module,
          'is_enabled': 0,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    const actions = [
      'pos_cashier',
      'catalog',
      'inventory',
      'purchasing',
      'finance',
      'reports',
      'parties',
      'settings',
      'backup_restore',
    ];
    for (var i = 0; i < actions.length; i++) {
      await db.insert(
        'dashboard_actions',
        {
          'position': i + 1,
          'action_id': actions[i],
          'is_enabled': 1,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    await db.insert(
      'schema_migrations',
      {
        'version': version,
        'name': 'module-registry-and-dashboard-actions',
        'checksum': 'module-registry-v10-2026-12',
        'applied_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }
}
