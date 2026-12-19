import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/database/branch_session_service.dart';
import '../../core/database/database_transaction_runner.dart';
import 'application/catalog_service.dart';
import 'data/catalog_repository.dart';
import 'presentation/catalog_screen.dart';

/// Composition root for the catalog feature.
///
/// The caller must supply the immutable session returned by the shared
/// BranchSessionService after authentication and active-membership validation.
/// Every catalog mutation revalidates that session inside its transaction.
class CatalogModule {
  const CatalogModule._();

  static Widget buildScreen({
    required Database database,
    required BranchSessionContext session,
  }) {
    final repository = CatalogRepository(
      database: database,
      transactionRunner: DatabaseTransactionRunner(database),
      session: session,
    );
    final service = CatalogService(repository: repository);
    return CatalogScreen(service: service);
  }
}
