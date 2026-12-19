import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Loads the repository's canonical schema v8 migration into an in-memory DB.
/// This deliberately tests the real migration, not a reduced table fixture.
Future<Database> openFullSchemaInventoryDatabase() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  print('[AGENT04-DB-01] before openDatabase');
  final database = await databaseFactory.openDatabase(inMemoryDatabasePath);
  print('[AGENT04-DB-02] after openDatabase');
  await database.execute('PRAGMA foreign_keys = ON');
  final sql =
      File('database/migrations/0001_initial_schema.sql').readAsStringSync();
  for (final statement in _splitSqlStatements(sql)) {
    final normalized = statement.trimLeft();
    if (normalized.isEmpty ||
        RegExp(
          r'^(PRAGMA|BEGIN\b|COMMIT\b|END\b|ROLLBACK\b)',
          caseSensitive: false,
        ).hasMatch(_withoutLeadingComments(normalized))) {
      continue;
    }
    await database.execute(statement);
  }
  final branch = (await database.query(
    'branches',
    columns: ['id'],
    limit: 1,
  ))
      .single;
  await database.insert('products', {
    'id': 'inventory-product-1',
    'branch_id': branch['id'],
    'code': 'INV-001',
    'name': 'منتج اختبار المخزون',
    'base_unit_name': 'حبة',
    'track_expiry': 1,
  });
  final role = (await database.query(
    'roles',
    columns: ['id'],
    limit: 1,
  ))
      .single;
  await database.insert('users', {
    'id': 'inventory-schema-user',
    'firebase_uid': 'inventory-schema-firebase-user',
    'role_id': role['id'],
    'full_name': 'Inventory Schema Test',
  });
  return database;
}

String _withoutLeadingComments(String sql) {
  var value = sql.trimLeft();
  while (value.startsWith('--')) {
    final end = value.indexOf('\n');
    if (end < 0) return '';
    value = value.substring(end + 1).trimLeft();
  }
  return value;
}

/// Semicolon-aware splitter that preserves trigger bodies and quoted strings.
List<String> _splitSqlStatements(String source) {
  final statements = <String>[];
  final current = StringBuffer();
  var quote = '';
  var lineComment = false;
  var blockComment = false;
  var trigger = false;
  var beginDepth = 0;
  var caseDepth = 0;
  final initialTokens = <String>[];
  var token = StringBuffer();

  void flushToken() {
    if (token.isEmpty) return;
    final word = token.toString().toUpperCase();
    token = StringBuffer();
    if (initialTokens.length < 3) initialTokens.add(word);
    trigger = trigger ||
        (initialTokens.length >= 2 &&
            initialTokens[0] == 'CREATE' &&
            initialTokens[1] == 'TRIGGER') ||
        (initialTokens.length >= 3 &&
            initialTokens[0] == 'CREATE' &&
            (initialTokens[1] == 'TEMP' || initialTokens[1] == 'TEMPORARY') &&
            initialTokens[2] == 'TRIGGER');
    if (!trigger) return;
    if (word == 'CASE') {
      caseDepth++;
    } else if (word == 'BEGIN') {
      beginDepth++;
    } else if (word == 'END') {
      if (caseDepth > 0) {
        caseDepth--;
      } else if (beginDepth > 0) {
        beginDepth--;
      }
    }
  }

  void finish() {
    flushToken();
    final value = current.toString().trim();
    if (value.isNotEmpty) statements.add(value);
    current.clear();
    initialTokens.clear();
    trigger = false;
    beginDepth = 0;
    caseDepth = 0;
  }

  for (var i = 0; i < source.length; i++) {
    final ch = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (lineComment) {
      current.write(ch);
      if (ch == '\n') lineComment = false;
      continue;
    }
    if (blockComment) {
      current.write(ch);
      if (ch == '*' && next == '/') {
        current.write(next);
        i++;
        blockComment = false;
      }
      continue;
    }
    if (quote.isNotEmpty) {
      current.write(ch);
      if (ch == quote) {
        if (next == quote && quote != ']') {
          current.write(next);
          i++;
        } else {
          quote = '';
        }
      }
      continue;
    }
    if (ch == '-' && next == '-') {
      flushToken();
      current.write(ch);
      current.write(next);
      i++;
      lineComment = true;
      continue;
    }
    if (ch == '/' && next == '*') {
      flushToken();
      current.write(ch);
      current.write(next);
      i++;
      blockComment = true;
      continue;
    }
    if (ch == "'" || ch == '"') {
      flushToken();
      quote = ch;
      current.write(ch);
      continue;
    }
    if (ch == '[') {
      flushToken();
      quote = ']';
      current.write(ch);
      continue;
    }
    if (ch == ';') {
      flushToken();
      if (!trigger || (beginDepth == 0 && caseDepth == 0)) {
        finish();
      } else {
        current.write(ch);
      }
      continue;
    }
    if (RegExp(r'[A-Za-z0-9_]').hasMatch(ch)) {
      token.write(ch);
    } else {
      flushToken();
    }
    current.write(ch);
  }
  flushToken();
  final tail = current.toString().trim();
  if (tail.isNotEmpty) statements.add(tail);
  return statements;
}
