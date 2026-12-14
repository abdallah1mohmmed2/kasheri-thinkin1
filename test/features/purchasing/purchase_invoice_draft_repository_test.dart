import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supermarket_erp/features/purchasing/data/purchase_invoice_draft_repository.dart';

void main() {
  late Database db;
  late PurchaseInvoiceDraftRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute(
      'CREATE TABLE parties (id TEXT PRIMARY KEY, branch_id TEXT NOT NULL, '
      'party_type TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 1, '
      'deleted_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE currencies (code TEXT PRIMARY KEY, '
      'is_active INTEGER NOT NULL DEFAULT 1)',
    );
    await db.execute(
      'CREATE TABLE warehouses (id TEXT PRIMARY KEY, branch_id TEXT NOT NULL, '
      'deleted_at TEXT)',
    );
    await db.execute('''
      CREATE TABLE purchase_invoices (
        id TEXT PRIMARY KEY,
        branch_id TEXT NOT NULL,
        invoice_no TEXT NOT NULL UNIQUE,
        supplier_invoice_no TEXT,
        client_uuid TEXT UNIQUE,
        party_id TEXT NOT NULL,
        warehouse_id TEXT,
        invoice_date TEXT NOT NULL,
        currency_code TEXT NOT NULL DEFAULT 'YER',
        exchange_rate REAL NOT NULL DEFAULT 1,
        foreign_amount REAL,
        subtotal REAL NOT NULL DEFAULT 0,
        discount_amount REAL NOT NULL DEFAULT 0,
        net_total REAL NOT NULL DEFAULT 0,
        paid_total REAL NOT NULL DEFAULT 0,
        remaining_lah REAL NOT NULL DEFAULT 0,
        cash_account_id TEXT,
        journal_entry_id TEXT,
        status TEXT NOT NULL DEFAULT 'POSTED',
        created_by TEXT,
        notes TEXT,
        created_at TEXT,
        updated_at TEXT,
        deleted_at TEXT
      )
    ''');
    for (final row in [
      {
        'id': 'supplier-a',
        'branch_id': 'branch-a',
        'party_type': 'SUPPLIER',
        'is_active': 1,
      },
      {
        'id': 'both-a',
        'branch_id': 'branch-a',
        'party_type': 'BOTH',
        'is_active': 1,
      },
      {
        'id': 'inactive-a',
        'branch_id': 'branch-a',
        'party_type': 'SUPPLIER',
        'is_active': 0,
      },
      {
        'id': 'customer-a',
        'branch_id': 'branch-a',
        'party_type': 'CUSTOMER',
        'is_active': 1,
      },
      {
        'id': 'supplier-b',
        'branch_id': 'branch-b',
        'party_type': 'SUPPLIER',
        'is_active': 1,
      },
    ]) {
      await db.insert('parties', row);
    }
    await db.insert('currencies', {'code': 'YER', 'is_active': 1});
    await db.insert('currencies', {'code': 'USD', 'is_active': 0});
    await db.insert('warehouses', {
      'id': 'warehouse-a',
      'branch_id': 'branch-a',
    });
    await db.insert('warehouses', {
      'id': 'warehouse-b',
      'branch_id': 'branch-b',
    });
    repository = PurchaseInvoiceDraftRepository(db);
  });

  tearDown(() => db.close());

  test('creates a draft without financial posting', () async {
    final draft = await repository.create(
      branchId: 'branch-a',
      invoiceNo: 'PUR-D-001',
      supplierId: 'supplier-a',
      invoiceDate: '2026-12-13',
      supplierInvoiceNo: 'SUP-INV-77',
      warehouseId: 'warehouse-a',
      notes: 'مسودة للمراجعة',
    );
    expect(draft.status, 'DRAFT');
    expect(draft.supplierId, 'supplier-a');
    final row = (await db.query('purchase_invoices')).single;
    expect(row['cash_account_id'], isNull);
    expect(row['journal_entry_id'], isNull);
    expect(row['paid_total'], 0);
    expect(row['net_total'], 0);
    expect(row['status'], 'DRAFT');
  });

  test('updates and soft-deletes only a draft header', () async {
    final created = await repository.create(
      branchId: 'branch-a',
      invoiceNo: 'PUR-D-EDIT',
      supplierId: 'supplier-a',
      invoiceDate: '2026-12-13',
    );
    final updated = await repository.update(
      branchId: 'branch-a',
      id: created.id,
      invoiceNo: 'PUR-D-EDIT-2',
      supplierId: 'both-a',
      invoiceDate: '2026-12-14',
      notes: 'تم تعديل المسودة',
    );
    expect(updated.invoiceNo, 'PUR-D-EDIT-2');
    expect(updated.supplierId, 'both-a');
    expect(updated.invoiceDate, '2026-12-14');
    expect(
      await repository.remove(
        branchId: 'branch-a',
        id: created.id,
      ),
      isTrue,
    );
    expect(
      await repository.getById(
        branchId: 'branch-a',
        id: created.id,
      ),
      isNull,
    );
    expect(
      await repository.remove(
        branchId: 'branch-a',
        id: created.id,
      ),
      isFalse,
    );
  });

  test('accepts supplier-capable BOTH parties', () async {
    final draft = await repository.create(
      branchId: 'branch-a',
      invoiceNo: 'PUR-D-002',
      supplierId: 'both-a',
      invoiceDate: '2026-12-13',
    );
    expect(draft.status, 'DRAFT');
  });

  test('rejects missing, inactive, customer and cross-branch suppliers',
      () async {
    for (final supplier in [
      'missing',
      'inactive-a',
      'customer-a',
      'supplier-b',
    ]) {
      await expectLater(
        repository.create(
          branchId: 'branch-a',
          invoiceNo: 'INVALID-$supplier',
          supplierId: supplier,
          invoiceDate: '2026-12-13',
        ),
        throwsArgumentError,
      );
    }
    expect(await db.query('purchase_invoices'), isEmpty);
  });

  test('rejects cross-branch warehouse', () async {
    await expectLater(
      repository.create(
        branchId: 'branch-a',
        invoiceNo: 'PUR-D-003',
        supplierId: 'supplier-a',
        invoiceDate: '2026-12-13',
        warehouseId: 'warehouse-b',
      ),
      throwsArgumentError,
    );
    expect(await db.query('purchase_invoices'), isEmpty);
  });

  test('rejects inactive currency and invalid date', () async {
    await expectLater(
      repository.create(
        branchId: 'branch-a',
        invoiceNo: 'PUR-D-004',
        supplierId: 'supplier-a',
        invoiceDate: '2026-12-13',
        currencyCode: 'USD',
      ),
      throwsArgumentError,
    );
    await expectLater(
      repository.create(
        branchId: 'branch-a',
        invoiceNo: 'PUR-D-005',
        supplierId: 'supplier-a',
        invoiceDate: 'not-a-date',
      ),
      throwsArgumentError,
    );
    expect(await db.query('purchase_invoices'), isEmpty);
  });

  test('lists and searches drafts within their branch', () async {
    await repository.create(
      branchId: 'branch-a',
      invoiceNo: 'PUR-D-006',
      supplierId: 'supplier-a',
      invoiceDate: '2026-12-13',
      supplierInvoiceNo: 'REF-ABC',
    );
    await repository.create(
      branchId: 'branch-b',
      invoiceNo: 'PUR-D-007',
      supplierId: 'supplier-b',
      invoiceDate: '2026-12-13',
    );
    expect(await repository.list(branchId: 'branch-a'), hasLength(1));
    expect(
      await repository.list(branchId: 'branch-a', search: 'REF-ABC'),
      hasLength(1),
    );
    expect(await repository.list(branchId: 'branch-b'), hasLength(1));
  });

  test('duplicate invoice number does not create another draft', () async {
    Future<void> createDraft() => repository.create(
          branchId: 'branch-a',
          invoiceNo: 'PUR-D-DUP',
          supplierId: 'supplier-a',
          invoiceDate: '2026-12-13',
        );
    await createDraft();
    await expectLater(createDraft(), throwsA(isA<DatabaseException>()));
    expect(await db.query('purchase_invoices'), hasLength(1));
  });
}
Formatted 3 files (2 changed) in 0.01 seconds.
##[group]Run flutter analyze --no-fatal-infos
flutter analyze --no-fatal-infos
shell: /usr/bin/bash -e {0}
env:
  FLUTTER_ROOT: /opt/hostedtoolcache/flutter/stable-3.50.3-x64/flutter
  PUB_CACHE: /home/runner/.pub-cache
##[endgroup]
Analyzing kasheri-thinkin1...                                   

   info • 'package:flutter/material.dart' is deprecated and shouldn't be used. Use package:material_ui/material_ui.dart instead. This feature was deprecated after v3.47.0-0.0.pre. Try replacing the use of the deprecated member with the replacement • lib/app.dart:1:1 • deprecated_member_use
   info • 'GlobalMaterialLocalizations' is deprecated and shouldn't be used. Use GlobalMaterialLocalizations from package:material_ui/material_ui.dart instead. This feature was deprecated after v3.47.0-0.0.pre. Try replacing the use of the deprecated member with the replacement • lib/app.dart:16:9 • deprecated_member_use
   info • 'GlobalCupertinoLocalizations' is deprecated and shouldn't be used. Use GlobalCupertinoLocalizations from package:cupertino_ui/cupertino_ui.dart instead. This feature was deprecated after v3.47.0-0.0.pre. Try replacing the use of the deprecated member with the replacement • lib/app.dart:18:9 • deprecated_member_use
   info • 'package:flutter/material.dart' is deprecated and shouldn't be used. Use package:material_ui/material_ui.dart instead. This feature was deprecated after v3.47.0-0.0.pre. Try replacing the use of the deprecated member with the replacement • lib/main.dart:1:1 • deprecated_member_use

4 issues found. (ran in 4.7s)
##[group]Run flutter test
flutter test
shell: /usr/bin/bash -e {0}
env:
  FLUTTER_ROOT: /opt/hostedtoolcache/flutter/stable-3.50.3-x64/flutter
  PUB_CACHE: /home/runner/.pub-cache
##[endgroup]

##[group]✅ Passing tests
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/supplier_repository_test.dart: creates and retrieves supplier in its branch
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/supplier_repository_test.dart: does not expose a supplier through another branch
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_repository_test.dart: creates a draft without financial posting
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/supplier_repository_test.dart: searches by name, code or phone and filters inactive suppliers
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/supplier_repository_test.dart: soft deactivation hides supplier from normal queries
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_repository_test.dart: updates and soft-deletes only a draft header
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/supplier_repository_test.dart: rejects empty names and negative payment terms
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_repository_test.dart: accepts supplier-capable BOTH parties
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_repository_test.dart: rejects missing, inactive, customer and cross-branch suppliers
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_repository_test.dart: rejects cross-branch warehouse
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_repository_test.dart: rejects inactive currency and invalid date
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_repository_test.dart: lists and searches drafts within their branch
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_repository_test.dart: duplicate invoice number does not create another draft
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_items_repository_test.dart: stores draft items and computes integer-scaled totals
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_items_repository_test.dart: accepts a shared catalog product with a matching unit
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_items_repository_test.dart: rejects products from another branch and inactive products
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_items_repository_test.dart: rejects non-draft invoices and cross-branch invoice access
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_items_repository_test.dart: rejects a unit belonging to a different product
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_items_repository_test.dart: rejects invalid quantity, conversion, discount and expiry
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/features/purchasing/purchase_invoice_draft_items_repository_test.dart: updates and removes an item without posting anything
✅ /home/runner/work/kasheri-thinkin1/kasheri-thinkin1/test/widget_test.dart: renders the Arabic dashboard shell
##[endgroup]

🎉 21 tests passed.
##[group]Run flutter build apk --debug
flutter build apk --debug
shell: /usr/bin/bash -e {0}
env:
  FLUTTER_ROOT: /opt/hostedtoolcache/flutter/stable-3.50.3-x64/flutter
  PUB_CACHE: /home/runner/.pub-cache
##[endgroup]
Running Gradle task 'assembleDebug'...                          
Loading package information...                                                  
Loading local repository...                                                     
[                                       ] 3% Loading local repository...        
[                                       ] 3% Fetch remote repository...         
[=                                      ] 3% Fetch remote repository...         
[=                                      ] 4% Fetch remote repository...         
[=                                      ] 5% Fetch remote repository...         
[==                                     ] 5% Fetch remote repository...         
[==                                     ] 6% Fetch remote repository...         
[==                                     ] 7% Fetch remote repository...         
[==                                     ] 7% Computing updates...               
[===                                    ] 8% Computing updates...               
[===                                    ] 10% Computing updates...              
[===                                    ] 10% Installing NDK (Side by side) 28.2
[===                                    ] 10% Downloading android-ndk-r28c-linux
[====                                   ] 10% Downloading android-ndk-r28c-linux
[====                                   ] 11% Downloading android-ndk-r28c-linux
[====                                   ] 12% Downloading android-ndk-r28c-linux
[=====                                  ] 13% Downloading android-ndk-r28c-linux
[=====                                  ] 14% Downloading android-ndk-r28c-linux
[=====                                  ] 15% Downloading android-ndk-r28c-linux
[======                                 ] 15% Downloading android-ndk-r28c-linux
[======                                 ] 16% Downloading android-ndk-r28c-linux
[======                                 ] 17% Downloading android-ndk-r28c-linux
[=======                                ] 18% Downloading android-ndk-r28c-linux
[=======                                ] 19% Downloading android-ndk-r28c-linux
[=======                                ] 20% Downloading android-ndk-r28c-linux
[========                               ] 20% Downloading android-ndk-r28c-linux
[========                               ] 21% Downloading android-ndk-r28c-linux
[========                               ] 22% Downloading android-ndk-r28c-linux
[=========                              ] 23% Downloading android-ndk-r28c-linux
[=========                              ] 24% Downloading android-ndk-r28c-linux
[=========                              ] 25% Downloading android-ndk-r28c-linux
[==========                             ] 25% Downloading android-ndk-r28c-linux
[==========                             ] 26% Downloading android-ndk-r28c-linux
[==========                             ] 27% Downloading android-ndk-r28c-linux
[===========                            ] 28% Downloading android-ndk-r28c-linux
[===========                            ] 29% Downloading android-ndk-r28c-linux
[===========                            ] 30% Downloading android-ndk-r28c-linux
[============                           ] 30% Downloading android-ndk-r28c-linux
[============                           ] 31% Downloading android-ndk-r28c-linux
[============                           ] 32% Downloading android-ndk-r28c-linux
[============                           ] 33% Downloading android-ndk-r28c-linux
[============                           ] 33% Unzipping...                      
[============                           ] 33% Unzipping... android-ndk-r28c/    
[============                           ] 33% Unzipping... android-ndk-r28c/READ
[=============                          ] 33% Unzipping... android-ndk-r28c/READ
[=============                          ] 33% Unzipping... android-ndk-r28c/meta
[=============                          ] 33% Unzipping... android-ndk-r28c/shad
[=============                          ] 33% Unzipping... android-ndk-r28c/ndk-
[=============                          ] 33% Unzipping... android-ndk-r28c/wrap
[=============                          ] 33% Unzipping... android-ndk-r28c/ndk-
[=============                          ] 33% Unzipping... android-ndk-r28c/tool
[=============                          ] 34% Unzipping... android-ndk-r28c/tool
[=============                          ] 35% Unzipping... android-ndk-r28c/tool
[==============                         ] 35% Unzipping... android-ndk-r28c/tool
[==============                         ] 36% Unzipping... android-ndk-r28c/tool
[==============                         ] 37% Unzipping... android-ndk-r28c/tool
[===============                        ] 38% Unzipping... android-ndk-r28c/tool
[===============                        ] 39% Unzipping... android-ndk-r28c/tool
[===============                        ] 40% Unzipping... android-ndk-r28c/tool
[================                       ] 40% Unzipping... android-ndk-r28c/tool
[================                       ] 41% Unzipping... android-ndk-r28c/tool
[================                       ] 42% Unzipping... android-ndk-r28c/tool
[=================                      ] 43% Unzipping... android-ndk-r28c/tool
[=================                      ] 44% Unzipping... android-ndk-r28c/tool
[=================                      ] 45% Unzipping... android-ndk-r28c/tool
[==================                     ] 45% Unzipping... android-ndk-r28c/tool
[==================                     ] 46% Unzipping... android-ndk-r28c/tool
[==================                     ] 47% Unzipping... android-ndk-r28c/tool
[===================                    ] 48% Unzipping... android-ndk-r28c/tool
[===================                    ] 49% Unzipping... android-ndk-r28c/tool
[===================                    ] 50% Unzipping... android-ndk-r28c/tool
[====================                   ] 50% Unzipping... android-ndk-r28c/tool
[====================                   ] 51% Unzipping... android-ndk-r28c/tool
[====================                   ] 52% Unzipping... android-ndk-r28c/tool
[=====================                  ] 53% Unzipping... android-ndk-r28c/tool
[=====================                  ] 54% Unzipping... android-ndk-r28c/tool
[=====================                  ] 54% Unzipping... android-ndk-r28c/buil
[=====================                  ] 54% Unzipping... android-ndk-r28c/sour
[=====================                  ] 54% Unzipping... android-ndk-r28c/NOTI
[=====================                  ] 54% Unzipping... android-ndk-r28c/ndk-
[=====================                  ] 54% Unzipping... android-ndk-r28c/NOTI
[=====================                  ] 54% Unzipping... android-ndk-r28c/pyth
[=====================                  ] 54% Unzipping... android-ndk-r28c/preb
[=====================                  ] 54% Unzipping... android-ndk-r28c/ndk-
[=====================                  ] 54% Unzipping... android-ndk-r28c/sour
[=====================                  ] 54% Unzipping... android-ndk-r28c/simp
[=====================                  ] 55% Unzipping... android-ndk-r28c/simp
[=====================                  ] 55% Unzipping... android-ndk-r28c/CHAN
[=======================================] 100% Unzipping... android-ndk-r28c/CHA

Checking the license for package CMake 3.22.1 in /usr/local/lib/android/sdk/licenses
License for package CMake 3.22.1 accepted.
Preparing "Install CMake 3.22.1 v.3.22.1".
"Install CMake 3.22.1 v.3.22.1" ready.
Installing CMake 3.22.1 in /usr/local/lib/android/sdk/cmake/3.22.1
"Install CMake 3.22.1 v.3.22.1" complete.
"Install CMake 3.22.1 v.3.22.1" finished.
Running Gradle task 'assembleDebug'...                            170.1s
✓ Built build/app/outputs/flutter-apk/app-debug.apk
Post job cleanup.
Post job cleanup.
[command]/usr/bin/git version
git version 2.56.1
Temporarily overriding HOME='/home/runner/work/_temp/5e19dd39-691a-4e63-8cec-ce08a84ea259' before making global git config changes
Adding repository directory to the temporary git global config as a safe directory
[command]/usr/bin/git config --global --add safe.directory /home/runner/work/kasheri-thinkin1/kasheri-thinkin1
[command]/usr/bin/git config --local --name-only --get-regexp core\.sshCommand
[command]/usr/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'core\.sshCommand' && git config --local --unset-all 'core.sshCommand' || :"
[command]/usr/bin/git config --local --name-only --get-regexp http\.https\:\/\/github\.com\/\.extraheader
http.https://github.com/.extraheader
[command]/usr/bin/git config --local --unset-all http.https://github.com/.extraheader
[command]/usr/bin/git submodule foreach --recursive sh -c "git config --local --name-only --get-regexp 'http\.https\:\/\/github\.com\/\.extraheader' && git config --local --unset-all 'http.https://github.com/.extraheader' || :"
[command]/usr/bin/git config --local --name-only --get-regexp ^includeIf\.gitdir:
[command]/usr/bin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Cleaning up orphan processes
Terminate orphan process: pid (3000) (java)
Terminate orphan process: pid (3146) (java)
Terminate orphan process: pid (3568) (java)
##[warning]Node.js 20 is deprecated. The following actions target Node.js 20 but are being forced to run on Node.js 24: actions/checkout@v4. For more information see: https://github.blog/changelog/2025-09-19-deprecation-of-node-20-on-github-actions-runners/
