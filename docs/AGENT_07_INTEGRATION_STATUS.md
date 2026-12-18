# Agent 07 — Reports, Integration, and QA

## Current implementation status

- Foundation synchronized with `integration/supermarket-erp` at commit `10119c0b2ca656890fed1a0cfcd50c39ae08d5fa`.
- Current branch: `agent/07-reports-integration-qa`.
- Report domain primitives are present: inclusive date range, display-only scale-10000 amount formatting, approved Arabic party-balance wording, immutable report definitions, and column validation.
- Existing tests cover date boundaries/reversed ranges, amount precision/rounding/negative values/int64 minimum, party-balance wording, and immutable/unique columns.
- The previous Android CI attempt failed only at the formatting gate: Dart reported both report model and test files as changed by `dart format`. The Windows job passed analysis, tests, and Windows build.
- The test file formatting was corrected in `9ae5da77fdb70c74130def0f572ce817adf611ab`. A follow-up CI run showed the report model still needed one formatter-specific line-wrap adjustment; that correction is in `b7eefce2335f74636fbd51840639dfac1e3181a9`.
- CI run `49133312235` confirmed the test file passed formatting, but the model file still failed the formatter gate. The model was corrected in `b7eefce2335f74636fbd51840639dfac1e3181a9`.
- SQLite query adapter and FFI tests were added afterward; the latest branch head requires a fresh CI run before any pass can be claimed.
- Added `SqliteReportQueries` with parameterized, branch-scoped read-only queries for sales invoices, sales returns, inventory batches, purchase invoices, and party ledger entries. These return source values without financial aggregation, currency conversion, or quantity rounding.
- Added in-memory SQLite FFI tests covering the five query paths and required branch scope. These tests use minimal table fixtures, not the complete Schema v8 migration; full-schema integration remains open.
- PDF/thermal output, report navigation/UI, and currency-safe financial totals remain unimplemented.

This layer deliberately does not recalculate source totals, introduce a second accounting engine, or modify shared app registration, package manifests, or schema.

## Cross-agent contract and dependency gates

- Production report adapters must consume reviewed read-only contracts from POS (Agent 03), inventory (Agent 04), purchasing (Agent 05), and finance (Agent 06). Do not copy unmerged feature code or guess repository APIs.
- Database access must use the official SQLite lifecycle/transaction handle owned by Agent 01.
- The inherited Schema v8 currently declares monetary fields as REAL, while the accepted finance contract expects exact scale-10000 integers. Agent 07 does not alter Schema v8; Agent 01 and Agent 06 must reconcile this before money-bearing SQL adapters are accepted.
- Inventory quantity precision must follow the approved inventory contract; do not infer rounding from floating-point storage.
- Reuse the designated shared `ReportTemplate`; do not create a competing template.
- PDF and thermal printing require coordinated package/build ownership and verified Android/Windows constraints.

## Remaining acceptance blockers

1. Integrate and review Agent 01's SQLite lifecycle contract; `SqliteReportQueries` currently accepts the already-open `DatabaseExecutor` so it does not create a competing connection.
2. Expand query coverage against the full schema and confirm return/status semantics with Agents 03–06.
3. Add uniform read-only adapters that map feature-owned results to report rows and preserve currency/quantity precision.
4. Complete PDF and thermal receipt/report templates using the shared report template and approved fonts/layout.
5. Add integration tests against a database created from the complete Schema v8 migration and realistic fixture data, including branch isolation, date boundaries, returns/voids, currencies, and empty-result cases.
6. Achieve green Android and Windows CI on the final branch head.

## QA evidence

- Previous CI run `49014775694`: Windows succeeded through analyze, tests, and Windows build; Android failed at the Dart formatting gate.
- Run `49133558169`: Windows passed analyze, tests, and Windows build; Android still failed formatting in `report_models.dart`.
- Run `49133906804`: Android formatter identified `report_models.dart` and `sqlite_report_queries_test.dart`; the two files were adjusted afterward.
- CI run `49133558169` passed formatting, analysis, tests, and Windows build on the then-current domain-only head, but Android formatting still failed. Run `49133906804` then identified formatter changes in the new report domain model and SQLite query test. Those formatting adjustments were committed afterward (`2e32ef8f16a0bdbb65121adc003c8b7ff22469bc`, `abb8303cd07f2f614e27a32c79afd8b234610c5f`). A run for the latest two formatting adjustments has not yet been verified.
- Local Flutter/Dart SDK is unavailable here, so no local test or build pass is claimed. The new query test fixtures still require CI validation.
- PR #6 remains open and is not merged.


## Formatter repair — 2026-12-13

- Corrected the report date-range initializer spacing flagged by the Android Dart formatter.
- Removed trailing whitespace from the SQLite report query test, including whitespace-only blank lines.
- Changes are limited to the Agent 07 branch. CI must re-run on the resulting head; no Android pass is claimed until the workflow completes.


## Second formatter correction — 2026-12-13

- Follow-up Android CI on commit `69671e54acd9b062188760f5952acf841d08c027` still reported the same two Dart files as formatter changes.
- Corrected the remaining double-space before the `ReportAmount` initializer colon and fixed the nested SQLite test callback closing indentation.
- A fresh CI run is required to confirm the formatter gate and all downstream checks; no pass is claimed yet.


## Formatter diagnosis and exact correction — 2026-12-13

- Ran the pinned Flutter/Dart 3.50.3 formatter in GitHub Actions on the exact two files that repeatedly failed the Android formatting gate.
- The formatter diff identified three changes in `report_models.dart`: initializer alignment in both constructors and a wrapped conditional expression in the party-balance label; it also identified callback indentation and test-call layout changes in `sqlite_report_queries_test.dart`.
- Applied the formatter-produced layout changes to the source files. The diagnostic run itself succeeded, but it only demonstrated the formatter patch; the full Android/Windows CI must pass on the updated branch head before this repair is accepted.
- The temporary diagnostic workflow is removed after collecting the exact patch.


## Schema v8 compatibility correction — 2026-12-13

- Compared every report query against the canonical `database/migrations/0001_initial_schema.sql` present in the Agent 01 foundation branch; Agent 07 carries the same migration blob.
- Confirmed the party ledger has no `branch_id`; branch scoping must be through `parties.branch_id`. Confirmed `sales_returns` and `stock_batches` have no `deleted_at` columns. The existing query layer already avoids filtering those absent columns.
- Tightened party joins for sales, returns, and purchases to prevent a branch-owned document from resolving a party owned by another branch; shared parties with a null branch remain joinable. Inventory product joins now enforce the same-branch-or-shared rule through the warehouse branch.
- Replaced hand-written miniature DDL fixtures with the exact CREATE TABLE definitions extracted from the canonical Schema v8 migration for all eleven report tables. Tests now seed required real-schema fields and exercise cross-branch sales, returns, stock batches, purchases, and ledger rows.
- The fixture installs the report-related table definitions from the canonical migration, not the entire 90-table database; full application-database lifecycle integration still depends on Agent 01's PR #5 being integrated and its lifecycle contract available on the target base.
- Agent 01 PR #5 is still open/unmerged at the time of this update. Do not describe its lifecycle API as present on `integration/supermarket-erp`.
- Android/Windows CI must run on the resulting Agent 07 head before acceptance. No new test/build pass is claimed here.


## Verified feature contract boundaries — 2026-12-13

The open feature PRs were inspected before deciding whether report adapters could safely bind to them:

- Agent 03 / PR #1 currently contributes exact-money POS domain models and return-draft rules, not a persisted sales repository or read-only reporting API. Its return model explicitly notes that Schema v8 does not store the original invoice-line reference required by its return contract.
- Agent 04 / PR #4 contributes a local inventory repository over the existing database handle. Its stock quantities are currently exposed as `double`; Agent 07 therefore leaves inventory quantities in their SQLite source representation and does not invent an integer scale or round them.
- Agent 05 / PR #11 currently contributes supplier CRUD over `parties`, not purchase invoice/receipt/return persistence.
- Agent 06 / PR #9 contributes exact scale-10000 money, journal/treasury validation, and party-balance domain models; it does not yet expose a persisted posting/read adapter for report consumption.
- All four PRs are open and unmerged. No feature-owned persistence API is copied into Agent 07. Financial totals and posted journal reports remain blocked until the owning agents publish persistence contracts and Agent 01's v9 scaled-money sidecar lifecycle is integrated.

The schema-backed query tests explicitly disable foreign-key enforcement because they install only the exact report-table DDL subset and intentionally omit unrelated referenced tables. They test query shape and branch isolation, not full database lifecycle or referential-integrity behavior.


## Query coverage expansion and shared-template gate — 2026-12-13

- Corrected the report SQL joins: removed a duplicated sales-party branch predicate and added the missing same-branch-or-shared-party predicate to purchase supplier joins. This prevents a branch-A purchase document that incorrectly references a branch-B party from displaying the foreign supplier.
- Expanded the Schema v8 DDL-subset FFI query test with:
  - sales date-range inclusive boundary and optional status filtering;
  - invalid cross-branch party references on sales and purchases;
  - FEFO ordering, null-expiry ordering, optional warehouse/product filters, and opt-in zero-stock inclusion;
  - explicit empty branch-scope rejection for all five query methods.
- The tests continue to install only the eleven exact report-table definitions extracted from the canonical migration. They do not claim to instantiate the complete database, triggers, views, or lifecycle.
- CI on the previous head `21fd48572cf690f85392317b88e51d7fd529e2bd` completed successfully on both platforms (PR run `49155650351`: Android format/analyze/test/debug APK and Windows analyze/test/build all passed). The expanded tests and SQL correction were committed after that run; their new head still requires CI.
- UI/template inspection: the Agent 07 branch and `integration/supermarket-erp` contain only the written `ReportTemplate` contract, not a shared `ReportTemplate` implementation or report screen/navigation. The current `lib/app.dart` is only the foundation dashboard. No duplicate report screen/template has been created because the contract explicitly requires shared-template reuse.
- Printing remains gated: no shared report template implementation, approved PDF/thermal API, font/assets ownership, or platform package/build contract is present in the integration tree. No PDF or thermal implementation is claimed.
- Agent 01 PR #5 remains open/unmerged and describes lifecycle plus scaled-money sidecar work on its own branch; none of those files are yet available on `integration/supermarket-erp`. Agent 07 does not copy or reimplement them.
- PR #6 remains open and unmerged. No other agent branch or integration branch was changed.


## CI failure diagnosis and correction — 2026-12-13

- PR CI run `49159702216` failed on the expanded test commit.
- Android failure was formatting-only in `sqlite_report_queries_test.dart`; Windows reached tests after analysis succeeded.
- Three test assumptions were corrected:
  1. Sales uses a LEFT JOIN for optional party metadata. A document referencing another branch's party remains in the report, but its party columns are null. The test now asserts both document rows and separately verifies the foreign party name is not exposed.
  2. Schema v8 sales status CHECK permits HELD/POSTED/VOID, not DRAFT. The date-boundary test now uses HELD.
  3. FEFO query includes positive-stock batches without an expiry date after dated batches. The expected ordering now includes the no-expiry batch.
- Removed the unnecessary sqflite import reported by Windows analysis.
- A fresh Android/Windows CI run is required for this correction; no green status is claimed yet.


## Final formatter repair and green cross-platform CI — 2026-12-16

- Current branch head: `68e646a7ac5d1c50873805078740d61b0a63e3c4`.
- Applied the exact formatter output to `test/features/reports/data/sqlite_report_queries_test.dart` in commit `c99cb1a8c4c23371e5878712849b37b757d8b947`. The report model required no further source edit in this final diagnostic.
- Removed the temporary formatter-diagnostic workflow step in commit `68e646a7ac5d1c50873805078740d61b0a63e3c4`; the committed CI workflow is back to its normal checks.
- Latest PR CI run `49813630008` completed successfully:
  - Android: formatter, analyze, Flutter tests, and debug APK build all passed.
  - Windows: analyze, Flutter tests, and Windows build all passed.
- Matching push CI run `49813616857` also completed successfully on the same head.
- PR #6 remains open and unmerged. No integration/main branch or other agent branch was changed.

## Remaining work after CI acceptance

1. Review and consume Agent 01's official SQLite lifecycle/database executor contract once it is available on the agreed integration base; keep the report query layer caller-owned and read-only.
2. Replace the eleven-table DDL-subset test setup with integration tests that create the full canonical database and exercise the official lifecycle, once that foundation is integrated.
3. Reconcile report adapters with the final persisted contracts from Agents 03–06. Do not infer posted/void/return semantics, money scale, currency aggregation, or inventory quantity precision.
4. Implement report screen/navigation only after the shared `ReportTemplate` implementation is actually present on the integration base. Do not create a feature-local competing template.
5. Implement PDF/thermal output only after the shared template, approved fonts/assets, printing API, and Android/Windows package ownership are settled.

CI green validates the current code and platform builds; it does not mean the above product/integration deliverables are complete.


## Report query review, row projection, and owner contracts — 2026-12-16

- Reviewed the current SQL against the accepted shared foundation contract and canonical Schema v8 table definitions. The shared foundation is now present on integration (runtime schema v10: v8 baseline plus v9 scaled-money sidecar and v10 registries); this Agent 07 branch has not yet adopted the managed provider for a production query factory.
- Kept report SQL read-only and non-financial: current document queries return identity/date/status/currency metadata and line counts, not calculated financial totals. Party ledger remains scoped through branch-owned parties because the ledger table has no direct branch key; shared-party ledger rows must not be exposed until a branch-safe relation is supplied.
- Added immutable ReportRow and ReportRowMapper. The mapper projects only ReportDefinition columns, preserves raw values and explicit nulls, rejects missing declared source columns, and performs no calculation, conversion, formatting, or quantity rounding.
- Added mapper tests for projection, ignored extra fields, null preservation, missing source columns, immutable values, and empty result lists.
- Expanded SQLite query edge tests for purchase status and inclusive date boundaries, sales-return inclusive date boundaries, soft-deleted sales exclusion, and nullable party metadata.
- Added docs/REPORT_DATA_CONTRACTS.md specifying the exact evidence required from Agents 01–06 before report adapters may consume their persisted data. It explicitly blocks financial recomputation, cross-currency aggregation, and invented quantity precision.
- Shared templates contract is present on integration, but a shared ReportTemplate implementation is not. No competing template, report UI, PDF, or thermal output was created.
- GitHub Actions runs were triggered for the new commits; their results must be checked on the final branch head before acceptance. No test/build pass is claimed by this documentation update.


## Finance-owned party-balance read integration — 2026-12-17

- Inspected the accepted foundation contract and Agent 06 PR #9. The finance branch exposes `FinancePostingService.partyBalance`, which reads scaled `lah_amount`/`alayh_amount` values through `ScaledMoneyStore`, rejects missing sidecar values, and returns signed `lah - alayh` as a scale-10,000 value.
- Added `SqliteReportQueries.partyBalances` with an injected `PartyBalanceReportReader`. It discovers active, branch-owned party/currency pairs and delegates each balance to the finance owner; it does not sum raw ledger values, recompute balances, or aggregate currencies.
- Added FFI tests for separate currency rows, signed values supplied by the finance contract, branch isolation, and empty branch rejection. The finance reader is stubbed in these query tests; a full database integration test against the real finance service and its scaled sidecar remains required.
- Documented the exact production binding to `FinancePostingService.partyBalance` in `docs/REPORT_DATA_CONTRACTS.md`.
- This is an adapter capability, not a claim that a report UI or production call site exists. Sales/purchase authoritative totals, returns, stock valuation, and COGS remain blocked on the persisted contracts from Agents 03–05 and costing integration.
- CI must be rechecked on the resulting branch head. No test or build result is claimed by this update.
