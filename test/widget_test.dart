import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/app.dart';
import 'package:supermarket_erp/core/database/sqlite_database.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('renders the Arabic dashboard shell with initialized SQLite',
      (tester) async {
    final directory =
        await Directory.systemTemp.createTemp('supermarket-widget-');
    final database =
        SqliteDatabase(databasePath: '${directory.path}/widget.sqlite');
    try {
      await tester.pumpWidget(SupermarketErpApp(database: database));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());

      expect(find.text('نظام إدارة السوبرماركت'), findsOneWidget);
      expect(find.text('لوحة التحكم'), findsOneWidget);
      expect(find.text('نقطة البيع'), findsOneWidget);
      expect(find.text('المخزون'), findsOneWidget);
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
