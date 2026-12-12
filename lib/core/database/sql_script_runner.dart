import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

class SqlScriptRunner {
  const SqlScriptRunner._();

  // dart format off
  static Future<void> execute(DatabaseExecutor database, String source) async {
    for (final statement in splitStatements(source)) {
      final sql = statement.trim();
      if (sql.isEmpty || _isConnectionControl(sql)) continue;
      await database.execute(sql);
    }
  }

  // dart format on
  static bool _isConnectionControl(String sql) {
    var remaining = sql.trimLeft();
    while (remaining.isNotEmpty) {
      if (remaining.startsWith('--')) {
        final newline = remaining.indexOf('\n');
        if (newline == -1) return false;
        remaining = remaining.substring(newline + 1).trimLeft();
        continue;
      }
      if (remaining.startsWith('/*')) {
        final end = remaining.indexOf('*/', 2);
        if (end == -1) return false;
        remaining = remaining.substring(end + 2).trimLeft();
        continue;
      }
      break;
    }
    return RegExp(
      r'^(BEGIN(?:\s+TRANSACTION)?|COMMIT|END|ROLLBACK)\b',
      caseSensitive: false,
    ).hasMatch(remaining) ||
        RegExp(r'^PRAGMA\b', caseSensitive: false).hasMatch(remaining);
  }

  @visibleForTesting
  static List<String> splitStatements(String source) {
    final result = <String>[];
    final current = StringBuffer();
    final initialTokens = <String>[];
    var token = StringBuffer();
    var quote = '';
    var lineComment = false;
    var blockComment = false;
    var isTrigger = false;
    var beginDepth = 0;
    var caseDepth = 0;

    void flushToken() {
      if (token.isEmpty) return;
      final word = token.toString().toUpperCase();
      token = StringBuffer();
      if (initialTokens.length < 3) initialTokens.add(word);
      isTrigger =
          isTrigger ||
          (initialTokens.length >= 2 &&
              initialTokens[0] == 'CREATE' &&
              initialTokens[1] == 'TRIGGER') ||
          (initialTokens.length >= 3 &&
              initialTokens[0] == 'CREATE' &&
              (initialTokens[1] == 'TEMP' ||
                  initialTokens[1] == 'TEMPORARY') &&
              initialTokens[2] == 'TRIGGER');
      if (!isTrigger) return;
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
      if (value.isNotEmpty) result.add(value);
      current.clear();
      initialTokens.clear();
      isTrigger = false;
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
        if (!isTrigger || (beginDepth == 0 && caseDepth == 0)) {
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
    if (tail.isNotEmpty) result.add(tail);
    return result;
  }
}
