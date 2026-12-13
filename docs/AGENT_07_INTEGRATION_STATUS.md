# Agent 07 — Reports, Integration, and QA

## Current implementation status

- Foundation synchronized with `integration/supermarket-erp` at commit `10119c0b2ca656890fed1a0cfcd50c39ae08d5fa`.
- Current branch: `agent/07-reports-integration-qa`.
- Report domain primitives are present: inclusive date range, display-only scale-10000 amount formatting, approved Arabic party-balance wording, immutable report definitions, and column validation.
- Existing tests cover date boundaries/reversed ranges, amount precision/rounding/negative values/int64 minimum, party-balance wording, and immutable/unique columns.
- The previous Android CI attempt failed only at the formatting gate: Dart reported both report model and test files as changed by `dart format`. The Windows job passed analysis, tests, and Windows build.
- The test file formatting was corrected in `9ae5da77fdb70c74130def0f572ce817adf611ab`. A follow-up CI run showed the report model still needed one formatter-specific line-wrap adjustment; that correction is in `b7eefce2335f74636fbd51840639dfac1e3181a9`.
- CI run `49133312235` confirmed the test file now passes formatting, but the model file still failed the formatter gate. The model was corrected in `b7eefce2335f74636fbd51840639dfac1e3181a9`; the next run must confirm the gate. No green result is claimed.
- Report SQL queries, SQLite adapters, PDF/thermal output, report navigation/UI, and full-schema integration tests are not implemented yet.

This layer deliberately does not recalculate source totals, introduce a second accounting engine, or modify shared app registration, package manifests, or schema.

## Cross-agent contract and dependency gates

- Production report adapters must consume reviewed read-only contracts from POS (Agent 03), inventory (Agent 04), purchasing (Agent 05), and finance (Agent 06). Do not copy unmerged feature code or guess repository APIs.
- Database access must use the official SQLite lifecycle/transaction handle owned by Agent 01.
- The inherited Schema v8 currently declares monetary fields as REAL, while the accepted finance contract expects exact scale-10000 integers. Agent 07 does not alter Schema v8; Agent 01 and Agent 06 must reconcile this before money-bearing SQL adapters are accepted.
- Inventory quantity precision must follow the approved inventory contract; do not infer rounding from floating-point storage.
- Reuse the designated shared `ReportTemplate`; do not create a competing template.
- PDF and thermal printing require coordinated package/build ownership and verified Android/Windows constraints.

## Remaining acceptance blockers

1. Publish and review SQLite database access contracts and feature query interfaces.
2. Implement parameterized, branch-scoped SQLite report queries for sales, inventory, purchases, and finance without duplicating accounting calculations.
3. Add uniform read-only adapters that map feature-owned results to report rows and preserve currency/quantity precision.
4. Complete PDF and thermal receipt/report templates using the shared report template and approved fonts/layout.
5. Add integration tests against a database created from the complete Schema v8 migration and realistic fixture data, including branch isolation, date boundaries, returns/voids, currencies, and empty-result cases.
6. Achieve green Android and Windows CI on the final branch head.

## QA evidence

- Previous CI run `49014775694`: Windows succeeded through analyze, tests, and Windows build; Android failed at `dart format --output=none --set-exit-if-changed .`, identifying the two report files above.
- Formatting fixes were pushed; latest CI run `49133312235` is queued.
- Local Flutter/Dart SDK is unavailable here, so no local test or build pass is claimed.
- PR #6 remains open and is not merged.
