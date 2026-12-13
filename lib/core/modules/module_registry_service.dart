import 'package:sqflite/sqflite.dart';

class ModuleRegistryService {
  ModuleRegistryService(this.database);

  final DatabaseExecutor database;

  static const kernelCapabilities = <String>{
    'database',
    'settings',
    'backup_restore',
    'dashboard',
    'audit',
    'branch_sessions',
  };

  static const optionalModules = <String>{
    'pos_cashier',
    'expiry_alerts',
    'bulk_pricing',
    'fx_audit',
    'credit_accounts',
    'local_device_transfer',
  };

  static const deferredModules = <String>{'local_device_transfer'};

  Future<bool> isEnabled(String moduleId) async {
    if (kernelCapabilities.contains(moduleId)) return true;
    if (!optionalModules.contains(moduleId)) {
      throw ArgumentError.value(moduleId, 'moduleId', 'Unknown module.');
    }
    if (deferredModules.contains(moduleId)) return false;
    final rows = await database.query(
      'enabled_modules',
      columns: ['is_enabled'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    return rows.isNotEmpty && rows.single['is_enabled'] == 1;
  }

  Future<Map<String, bool>> enabledState() async {
    final rows = await database.query('enabled_modules');
    return {
      for (final module in optionalModules)
        module: !deferredModules.contains(module) &&
            rows.any(
              (row) =>
                  row['module_id'] == module && row['is_enabled'] == 1,
            ),
    };
  }

  Future<void> setEnabled(
    String moduleId, {
    required bool enabled,
    String? updatedBy,
  }) async {
    if (kernelCapabilities.contains(moduleId)) {
      throw StateError('Kernel capabilities are always enabled.');
    }
    if (!optionalModules.contains(moduleId)) {
      throw ArgumentError.value(moduleId, 'moduleId', 'Unknown module.');
    }
    if (deferredModules.contains(moduleId) && enabled) {
      throw StateError('This module is deferred and cannot be enabled.');
    }
    await database.insert(
      'enabled_modules',
      {
        'module_id': moduleId,
        'is_enabled': enabled ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'updated_by': updatedBy,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

class DashboardActionRegistry {
  DashboardActionRegistry(this.database, this.modules);

  final Database database;
  final ModuleRegistryService modules;

  static const actionModules = <String, String>{
    'pos_cashier': 'pos_cashier',
  };

  static const allowedActions = <String>{
    'pos_cashier',
    'catalog',
    'inventory',
    'purchasing',
    'finance',
    'reports',
    'parties',
    'settings',
    'backup_restore',
  };

  Future<List<String>> actions() async {
    final rows = await database.query(
      'dashboard_actions',
      where: 'is_enabled = 1',
      orderBy: 'position ASC',
    );
    final result = <String>[];
    for (final row in rows) {
      final id = row['action_id'] as String;
      if (!allowedActions.contains(id)) continue;
      final module = actionModules[id];
      if (module != null && !await modules.isEnabled(module)) continue;
      result.add(id);
    }
    return result;
  }

  Future<void> saveActions(List<String> actionIds) async {
    if (actionIds.length > 9 ||
        actionIds.toSet().length != actionIds.length ||
        actionIds.any((id) => !allowedActions.contains(id))) {
      throw ArgumentError(
        'Dashboard actions must be unique known actions (1–9).',
      );
    }
    for (final id in actionIds) {
      final module = actionModules[id];
      if (module != null && !await modules.isEnabled(module)) {
        throw StateError(
          'Cannot add a dashboard action for a disabled module.',
        );
      }
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await database.transaction((txn) async {
      await txn.delete('dashboard_actions');
      for (var i = 0; i < actionIds.length; i++) {
        await txn.insert('dashboard_actions', {
          'position': i + 1,
          'action_id': actionIds[i],
          'is_enabled': 1,
          'updated_at': now,
        });
      }
    });
  }
}

class AppSettingsStore {
  AppSettingsStore(this.database);

  final DatabaseExecutor database;

  Future<String?> read(String key) async {
    final rows = await database.query(
      'app_settings',
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['setting_value'] as String;
  }

  Future<void> write(String key, String value) async {
    if (key.trim().isEmpty) throw ArgumentError.value(key, 'key');
    await database.insert(
      'app_settings',
      {
        'setting_key': key,
        'setting_value': value,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
