import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'database_health_service.dart';
import 'sqlite_database.dart';

class SqliteBackupManifest {
  const SqliteBackupManifest({
    required this.filePath,
    required this.sha256,
    required this.sizeBytes,
    required this.schemaVersion,
    required this.createdAt,
    required this.appVersion,
  });

  final String filePath;
  final String sha256;
  final int sizeBytes;
  final int schemaVersion;
  final String createdAt;
  final String appVersion;

  Map<String, Object> toJson() => {
        'file_path': p.basename(filePath),
        'sha256': sha256,
        'size_bytes': sizeBytes,
        'schema_version': schemaVersion,
        'created_at': createdAt,
        'app_version': appVersion,
      };
}

class SqliteBackupService {
  SqliteBackupService(this.provider);

  final SqliteDatabase provider;

  Future<SqliteBackupManifest> createBackup({
    required String destinationPath,
    required String appVersion,
  }) async {
    final target = File(destinationPath);
    await target.parent.create(recursive: true);
    if (await target.exists()) {
      throw StateError('Backup destination already exists.');
    }

    final livePath = await provider.resolvedDatabasePath;
    await provider.close();
    try {
      final liveFile = File(livePath);
      if (!await liveFile.exists()) {
        throw StateError('The local database file is missing.');
      }
      final walFile = File('$livePath-wal');
      if (await walFile.exists() && await walFile.length() > 0) {
        throw StateError(
          'WAL still contains data after checkpoint; refusing an incomplete backup.',
        );
      }
      await liveFile.copy(target.path);
      await _validateDatabase(target.path);
      final bytes = await target.readAsBytes();
      final manifest = SqliteBackupManifest(
        filePath: target.path,
        sha256: sha256.convert(bytes).toString(),
        sizeBytes: bytes.length,
        schemaVersion: SqliteDatabase.schemaVersion,
        createdAt: DateTime.now().toUtc().toIso8601String(),
        appVersion: appVersion,
      );
      await File('${target.path}.manifest.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
        flush: true,
      );
      return manifest;
    } catch (_) {
      if (await target.exists()) await target.delete();
      final manifestFile = File('${target.path}.manifest.json');
      if (await manifestFile.exists()) await manifestFile.delete();
      rethrow;
    } finally {
      await provider.database;
    }
  }

  Future<SqliteBackupManifest> restoreBackup({
    required String sourcePath,
    required String expectedSha256,
    required String appVersion,
  }) async {
    final source = File(sourcePath);
    if (!await source.exists()) throw StateError('Backup file does not exist.');
    final sourceAbsolute = p.normalize(p.absolute(source.path));
    final databasePath = await provider.resolvedDatabasePath;
    if (sourceAbsolute == p.normalize(p.absolute(databasePath))) {
      throw ArgumentError('The live database cannot be restored over itself.');
    }
    final sourceBytes = await source.readAsBytes();
    final actualHash = sha256.convert(sourceBytes).toString();
    if (actualHash != expectedSha256) {
      throw StateError('Backup checksum mismatch; restore was cancelled.');
    }

    final directory = File(databasePath).parent;
    await directory.create(recursive: true);
    final suffix = DateTime.now().microsecondsSinceEpoch;
    final stagedPath = p.join(directory.path, 'restore-$suffix.sqlite');
    final staged = await source.copy(stagedPath);
    await _validateDatabase(staged.path);

    final safetyBackupPath =
        p.join(directory.path, 'pre-restore-$suffix.sqlite');
    await createBackup(
      destinationPath: safetyBackupPath,
      appVersion: appVersion,
    );

    await provider.close();
    final live = File(databasePath);
    final rollback = File('$databasePath.rollback');
    var liveMoved = false;
    var stagedInstalled = false;
    try {
      if (await rollback.exists()) await rollback.delete();
      if (await live.exists()) {
        await live.rename(rollback.path);
        liveMoved = true;
      }
      await _deleteSidecars(databasePath);
      await staged.rename(databasePath);
      stagedInstalled = true;
      final restoredDb = await provider.database;
      final report = await DatabaseHealthService().inspect(restoredDb);
      if (!report.isHealthy) {
        throw StateError(
            'Restored database failed post-restore health checks.');
      }
      if (await rollback.exists()) await rollback.delete();
      return SqliteBackupManifest(
        filePath: databasePath,
        sha256: actualHash,
        sizeBytes: sourceBytes.length,
        schemaVersion: report.schemaVersion,
        createdAt: DateTime.now().toUtc().toIso8601String(),
        appVersion: appVersion,
      );
    } catch (_) {
      await provider.close();
      // Never delete the original database when its rename did not complete.
      if (stagedInstalled && await live.exists()) await live.delete();
      if (liveMoved && await rollback.exists()) {
        await rollback.rename(databasePath);
      }
      await _deleteSidecars(databasePath);
      await provider.database;
      rethrow;
    } finally {
      if (await staged.exists()) await staged.delete();
    }
  }

  Future<void> _validateDatabase(String path) async {
    final candidate = await openDatabase(
      path,
      readOnly: true,
      singleInstance: false,
    );
    try {
      final integrity = await candidate.rawQuery('PRAGMA integrity_check');
      final foreignKeys = await candidate.rawQuery('PRAGMA foreign_key_check');
      final version = await candidate.rawQuery('PRAGMA user_version');
      final schemaVersion = (version.first.values.first as num).toInt();
      if (integrity.length != 1 ||
          integrity.first.values.first.toString().toLowerCase() != 'ok' ||
          foreignKeys.isNotEmpty ||
          schemaVersion != SqliteDatabase.schemaVersion) {
        throw StateError(
            'Backup integrity, foreign-key, or schema-version check failed.');
      }
    } finally {
      await candidate.close();
    }
  }

  Future<void> _deleteSidecars(String path) async {
    for (final suffix in ['-wal', '-shm']) {
      final file = File('$path$suffix');
      if (await file.exists()) await file.delete();
    }
  }
}
