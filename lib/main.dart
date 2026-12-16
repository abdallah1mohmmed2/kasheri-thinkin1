import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import 'app.dart';
import 'core/database/database_health_service.dart';
import 'core/database/sqlite_database.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(DatabaseBootstrap(database: SqliteDatabase()));
}

class DatabaseBootstrap extends StatefulWidget {
  const DatabaseBootstrap({required this.database, super.key});

  final SqliteDatabase database;

  @override
  State<DatabaseBootstrap> createState() => _DatabaseBootstrapState();
}

class _DatabaseBootstrapState extends State<DatabaseBootstrap> {
  late Future<Database> _opening;

  @override
  void initState() {
    super.initState();
    _opening = _initialize();
  }

  Future<Database> _initialize() async {
    final db = await widget.database.database;
    final health = await DatabaseHealthService().inspect(db);
    if (!health.isHealthy) {
      throw StateError('Local SQLite database failed its health checks.');
    }
    return db;
  }

  void _retry() {
    setState(() {
      _opening = widget.database.database;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Database>(
      future: _opening,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return SupermarketErpApp(database: widget.database);
        }
        if (snapshot.hasError) {
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.storage_rounded, size: 48),
                      const SizedBox(height: 16),
                      const Text(
                        'تعذر فتح قاعدة البيانات المحلية',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(snapshot.error.toString(),
                          textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(
                          onPressed: _retry,
                          child: const Text('إعادة المحاولة')),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
        );
      },
    );
  }
}
